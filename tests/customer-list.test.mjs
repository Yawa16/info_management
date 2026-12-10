import assert from "node:assert/strict";
import fs from "node:fs";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import {
  customerListOptions,
  formatCustomerNumber,
  formatCustomerStamp,
  loadCustomers,
} from "../lib/customers/list.ts";

function mockClient(requests, { customerRows = [], profiles = [] } = {}) {
  return createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        const table = request.pathname.split("/").pop();
        if (table === "profiles") {
          return new Response(JSON.stringify(profiles), {
            status: 200,
            headers: { "content-type": "application/json" },
          });
        }
        const status = request.searchParams.get("status");
        const hasSearch = request.searchParams.has("or");
        const count = status === "eq.Inactive"
          ? hasSearch ? 1 : 0
          : status === "eq.Active"
            ? hasSearch ? 2 : 82
            : hasSearch ? 3 : 82;
        const headers = { "content-range": `0-${count - 1}/${count}`, "content-type": "application/json" };
        if (init.method === "HEAD") return new Response(null, { status: 200, headers });
        return new Response(JSON.stringify(table === "customer" ? customerRows : []), { status: 200, headers });
      },
    },
  });
}

test("regular users are restricted in the database query even with an All URL", async () => {
  const requests = [];
  const options = customerListOptions(false, { status: "All" });
  const result = await loadCustomers(mockClient(requests), false, { ...options, status: "All" });

  assert.equal(requests.length, 1);
  assert.equal(requests[0].request.searchParams.get("status"), "eq.Active");
  assert.equal(requests[0].request.searchParams.get("select"), "cust_no,cust_name,address,pay_terms");
  assert.equal(result.counts, null);
});

test("manager status tabs count filtered rows and display inactive metadata", async () => {
  const requests = [];
  const options = customerListOptions(true, { status: "Inactive", q: "Net 30", page: "2" });
  const result = await loadCustomers(mockClient(requests), true, options);

  assert.deepEqual(result.counts, { Active: 2, Inactive: 1, All: 3 });
  const rows = requests.find(({ method }) => method === "GET").request;
  assert.equal(rows.searchParams.get("status"), "eq.Inactive");
  assert.match(rows.searchParams.get("select"), /status,stamp/);
  assert.equal(rows.searchParams.get("offset"), "50");
  for (const { request } of requests) {
    const customerIds = request.searchParams.get("cust_no");
    assert.ok(customerIds?.startsWith("in.("));
    assert.equal(customerIds.slice(4, -1).split(",").length, 82);
    assert.equal(request.searchParams.get("or"), '(cust_no.ilike."%Net 30%",cust_name.ilike."%Net 30%",address.ilike."%Net 30%",pay_terms.ilike."%Net 30%")');
  }
});

test("manager status tabs show baseline totals and the actual inactive count", async () => {
  const requests = [];
  const options = customerListOptions(true, {});
  const result = await loadCustomers(mockClient(requests), true, options);

  assert.deepEqual(result.counts, { Active: 82, Inactive: 0, All: 82 });
  const rows = requests.find(({ method }) => method === "GET").request;
  const customerIds = rows.searchParams.get("cust_no");
  assert.ok(customerIds?.startsWith("in.("));
  assert.equal(customerIds.slice(4, -1).split(",").length, 82);
  assert.equal(customerIds.slice(4, -1).split(",")[0], "C0001");
  assert.equal(customerIds.slice(4, -1).split(",").at(-1), "C0082");
});

test("search syntax is quoted and LIKE wildcards in input are escaped", async () => {
  const requests = [];
  const options = customerListOptions(true, { q: 'a",status.eq.Inactive%_\\' });
  await loadCustomers(mockClient(requests), true, options);
  const filter = requests[0].request.searchParams.get("or");
  assert.ok(filter.includes('a\\",status.eq.Inactive\\%\\_\\\\'));
  assert.equal(requests[0].request.searchParams.get("status"), "eq.Active");
});

test("customer stamps display first names without loading hidden price data", async () => {
  const requests = [];
  const customers = [
    {
      cust_no: "C0001",
      cust_name: "Customer One",
      address: null,
      pay_terms: null,
      status: "Active",
      stamp: "EDITED user1 2026-10-13 1:01 PM",
    },
    {
      cust_no: "C0002",
      cust_name: "Customer Two",
      address: null,
      pay_terms: null,
      status: "Active",
      stamp: "RESTORED account@example.com 2026-12-02 2:06 PM",
    },
    {
      cust_no: "C0003",
      cust_name: "Customer Three",
      address: null,
      pay_terms: null,
      status: "Active",
      stamp: "CREATED 00000000-0000-0000-0000-000000000003 2026-12-02 2:06 PM",
    },
  ];
  const profiles = [
    { id: "00000000-0000-0000-0000-000000000001", first_name: "Sarah", email: "user1@example.com" },
    { id: "00000000-0000-0000-0000-000000000002", first_name: "Yawa", email: "account@example.com" },
    { id: "00000000-0000-0000-0000-000000000003", first_name: "Gabby", email: "gabby@example.com" },
  ];

  const result = await loadCustomers(
    mockClient(requests, { customerRows: customers, profiles }),
    true,
    customerListOptions(true, {}),
  );

  assert.equal(result.customers[0].stamp, "EDITED Sarah 2026-10-13 1:01 PM");
  assert.equal(result.customers[1].stamp, "RESTORED Yawa 2026-12-02 2:06 PM");
  assert.equal(result.customers[2].stamp, "CREATED Gabby 2026-12-02 2:06 PM");
  assert.equal(
    requests.some(({ request }) =>
      request.pathname.endsWith("/customer_product_pricehist"),
    ),
    false,
  );
});

test("unmatched customer stamp actors are not displayed as usernames", () => {
  assert.equal(
    formatCustomerStamp("EDITED missing-user 2026-10-13 1:01 PM", new Map()),
    "EDITED Unknown account 2026-10-13 1:01 PM",
  );
});

test("customer IDs display with the requested C-### format", () => {
  assert.equal(formatCustomerNumber("C0001"), "C-001");
  assert.equal(formatCustomerNumber("C-082"), "C-082");
  assert.equal(formatCustomerNumber("T-001"), "T-001");
});


test("inactive customers expose Restore to managers while active customers expose Delete", () => {
  const page = fs.readFileSync(new URL("../app/(protected)/customers/page.tsx", import.meta.url), "utf8");
  assert.match(page, /customer\.status === "Inactive" && isManager && <CustomerStatusButton[\s\S]*?operation="restore"/);
  assert.match(page, /customer\.status !== "Inactive" && canDelete && <CustomerStatusButton[\s\S]*?operation="delete"/);
});
