import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import { departmentListOptions, loadDepartments } from "../lib/human-resources/departments.ts";

function mockClient(requests, departments = [], profiles = []) {
  return createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        if (request.pathname.endsWith("/profiles")) {
          return new Response(JSON.stringify(profiles), {
            status: 200,
            headers: { "content-type": "application/json" },
          });
        }
        if (request.pathname.endsWith("/hr_display_codes")) {
          return new Response(JSON.stringify(departments.map((department, index) => ({
            entity: "department",
            source_code: department.deptcode,
            display_code: `D-${String(index + 1).padStart(3, "0")}`,
          }))), {
            status: 200,
            headers: { "content-type": "application/json" },
          });
        }
        const deleted = request.searchParams.get("is_deleted");
        const count = deleted === "eq.true" ? 1 : deleted === "eq.false" ? 2 : 3;
        const headers = {
          "content-range": `0-${count - 1}/${count}`,
          "content-type": "application/json",
        };
        if (init.method === "HEAD") return new Response(null, { status: 200, headers });
        return new Response(
          JSON.stringify(request.pathname.endsWith("/department") ? departments : []),
          { status: 200, headers },
        );
      },
    },
  });
}

test("regular users are restricted to active departments and receive no status metadata", async () => {
  const requests = [];
  const options = departmentListOptions(false, { status: "All" });
  const result = await loadDepartments(mockClient(requests), false, {
    ...options,
    status: "All",
  });

  assert.equal(requests.length, 1);
  assert.equal(requests[0].request.searchParams.get("is_deleted"), "eq.false");
  assert.equal(
    requests[0].request.searchParams.get("select"),
    "deptcode,deptname",
  );
  assert.equal(result.counts, null);
});

test("manager listing includes status tabs and searches both department fields", async () => {
  const requests = [];
  const departments = [
    { deptcode: "D01", deptname: "Engineering", is_deleted: true, stamp: "DELETED editor@example.com 2026-12-01 9:00 AM" },
  ];
  const profiles = [{
    id: "editor-id",
    first_name: "Mika",
    email: "editor@example.com",
  }];
  const options = departmentListOptions(true, {
    status: "Inactive",
    q: "D01",
    page: "2",
  });
  const result = await loadDepartments(mockClient(requests, departments, profiles), true, options);

  assert.deepEqual(result.departments, [
    { dept_code: "D01", display_code: "D-001", dept_name: "Engineering", status: "Inactive", stamp: "DELETED Mika 2026-12-01 9:00 AM" },
  ]);
  assert.deepEqual(result.counts, { Active: 2, Inactive: 1, All: 3 });
  const rows = requests.find(({ method }) => method === "GET").request;
  assert.equal(rows.searchParams.get("is_deleted"), "eq.true");
  assert.match(rows.searchParams.get("select"), /is_deleted,stamp/);
  assert.equal(rows.searchParams.get("offset"), "50");
  for (const { request } of requests.filter(({ request }) => request.pathname.endsWith("/department"))) {
    assert.equal(
      request.searchParams.get("or"),
      '(deptcode.ilike."%D01%",deptname.ilike."%D01%")',
    );
  }
});

test("search input is quoted and LIKE wildcards are escaped", async () => {
  const requests = [];
  await loadDepartments(
    mockClient(requests),
    true,
    departmentListOptions(true, { q: 'a",is_deleted.eq.true%_\\' }),
  );

  const filters = requests.map(({ request }) => request.searchParams.get("or"));
  assert.ok(filters.every((filter) => filter.includes('a\\",is\\_deleted.eq.true\\%\\_\\\\')));
});
