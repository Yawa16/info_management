import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import {
  employeeListOptions,
  loadEmployees,
} from "../lib/human-resources/employees.ts";

function mockClient(requests, { employees = [], profiles = [] } = {}) {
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
          return new Response(JSON.stringify(employees.map((employee, index) => ({
            entity: "employee",
            source_code: employee.emp_no,
            display_code: `E-${String(index + 1).padStart(3, "0")}`,
          }))), {
            status: 200,
            headers: { "content-type": "application/json" },
          });
        }
        const status = request.searchParams.get("status");
        const count = status === "eq.Inactive" ? 1 : status === "eq.Active" ? 3 : 4;
        const headers = {
          "content-range": `0-${count - 1}/${count}`,
          "content-type": "application/json",
        };
        if (init.method === "HEAD") return new Response(null, { status: 200, headers });
        return new Response(JSON.stringify(employees), { status: 200, headers });
      },
    },
  });
}

test("regular users always receive active employees without record metadata", async () => {
  const requests = [];
  const options = employeeListOptions(false, { status: "All" });
  const result = await loadEmployees(mockClient(requests), false, {
    ...options,
    status: "All",
  });

  assert.equal(requests.length, 1);
  assert.equal(requests[0].request.pathname, "/rest/v1/employee_management");
  assert.equal(requests[0].request.searchParams.get("status"), "eq.Active");
  assert.equal(
    requests[0].request.searchParams.get("select"),
    "emp_no,last_name,first_name,gender,birth_date,hire_date,sep_date",
  );
  assert.equal(result.counts, null);
});

test("managers can filter record status and see separation date separately", async () => {
  const requests = [];
  const options = employeeListOptions(true, {
    status: "Inactive",
    q: "Nguyen",
    page: "2",
  });
  const result = await loadEmployees(mockClient(requests), true, options);

  assert.deepEqual(result.counts, { Active: 3, Inactive: 1, All: 4 });
  const rows = requests.find(({ method }) => method === "GET").request;
  assert.equal(rows.searchParams.get("status"), "eq.Inactive");
  assert.match(rows.searchParams.get("select"), /sep_date,status,stamp/);
  assert.equal(rows.searchParams.get("offset"), "50");
  for (const { request } of requests) {
    assert.equal(
      request.searchParams.get("or"),
      '(emp_no.ilike."%Nguyen%",last_name.ilike."%Nguyen%",first_name.ilike."%Nguyen%",gender.ilike."%Nguyen%")',
    );
  }
});

test("non-manager status and PostgREST filter syntax are constrained", async () => {
  assert.equal(employeeListOptions(false, { status: "Inactive" }).status, "Active");
  const requests = [];
  await loadEmployees(
    mockClient(requests),
    false,
    employeeListOptions(false, { q: 'a",status.eq.Inactive%_\\' }),
  );
  const filter = requests[0].request.searchParams.get("or");
  assert.ok(filter.includes('a\\",status.eq.Inactive\\%\\_\\\\'));
  assert.equal(requests[0].request.searchParams.get("status"), "eq.Active");
});

test("employee stamps resolve to the editor first name", async () => {
  const requests = [];
  const result = await loadEmployees(
    mockClient(requests, {
      employees: [{
        emp_no: "E001",
        stamp: "EDITED editor@example.com 2026-12-01 9:00 AM",
      }],
      profiles: [{
        id: "editor-id",
        first_name: "Mika",
        email: "editor@example.com",
      }],
    }),
    true,
    employeeListOptions(true, {}),
  );

  assert.equal(result.employees[0].stamp, "EDITED Mika 2026-12-01 9:00 AM");
  assert.equal(result.employees[0].display_code, "E-001");
});
