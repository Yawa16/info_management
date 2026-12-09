import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import {
  employeeListOptions,
  loadEmployeeAssignments,
  loadEmployees,
} from "../lib/human-resources/employees.ts";

function mockClient(requests) {
  return createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        const status = request.searchParams.get("status");
        const count = status === "eq.Inactive" ? 1 : status === "eq.Active" ? 3 : 4;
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

test("salary is omitted from assignment responses without View Job History", async () => {
  const requests = [];
  const client = createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url) => {
        const request = new URL(url);
        requests.push(request);
        return new Response(JSON.stringify([{
          emp_no: "E001",
          job_code: "J001",
          dept_code: "D01",
          eff_date: "2020-01-01",
          salary: 45000,
        }]), { status: 200, headers: { "content-type": "application/json" } });
      },
    },
  });

  const hidden = await loadEmployeeAssignments(client, ["E001"], false);
  assert.equal(requests[0].searchParams.get("select"), "emp_no,job_code,dept_code,eff_date");
  assert.equal(hidden.get("E001").salary, null);

  const visible = await loadEmployeeAssignments(client, ["E001"], true);
  assert.equal(
    requests[1].searchParams.get("select"),
    "emp_no,job_code,dept_code,eff_date,salary",
  );
  assert.equal(visible.get("E001").salary, 45000);
});
