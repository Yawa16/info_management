import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import { jobListOptions, loadJobs } from "../lib/human-resources/jobs.ts";

function mockClient(requests) {
  return createClient("https://example.supabase.co", "test-key", {
    auth: { persistSession: false },
    global: {
      fetch: async (url, init) => {
        const request = new URL(url);
        requests.push({ request, method: init.method });
        const status = request.searchParams.get("status");
        const count = status === "eq.Inactive" ? 1 : status === "eq.Active" ? 2 : 3;
        const headers = { "content-range": `0-${count - 1}/${count}`, "content-type": "application/json" };
        if (init.method === "HEAD") return new Response(null, { status: 200, headers });
        return new Response(JSON.stringify([]), { status: 200, headers });
      },
    },
  });
}

test("regular users are restricted to active jobs without status metadata", async () => {
  const requests = [];
  const options = jobListOptions(false, { status: "All" });
  const result = await loadJobs(mockClient(requests), false, { ...options, status: "All" });

  assert.equal(requests.length, 1);
  assert.equal(requests[0].request.searchParams.get("status"), "eq.Active");
  assert.equal(requests[0].request.pathname, "/rest/v1/job_management");
  assert.equal(requests[0].request.searchParams.get("select"), "job_code,job_desc");
  assert.equal(result.counts, null);
});

test("managers can filter inactive jobs and receive status counts", async () => {
  const requests = [];
  const options = jobListOptions(true, { status: "Inactive", q: "Engineer", page: "2" });
  const result = await loadJobs(mockClient(requests), true, options);

  assert.deepEqual(result.counts, { Active: 2, Inactive: 1, All: 3 });
  const rows = requests.find(({ method }) => method === "GET").request;
  assert.equal(rows.searchParams.get("status"), "eq.Inactive");
  assert.match(rows.searchParams.get("select"), /status,stamp/);
  assert.equal(rows.searchParams.get("offset"), "50");
  for (const { request } of requests) {
    assert.equal(request.searchParams.get("or"), '(job_code.ilike."%Engineer%",job_desc.ilike."%Engineer%")');
  }
});

test("job search quotes PostgREST syntax and escapes LIKE wildcards", async () => {
  const requests = [];
  await loadJobs(
    mockClient(requests),
    true,
    jobListOptions(true, { q: 'a",status.eq.Inactive%_\\' }),
  );
  const filter = requests[0].request.searchParams.get("or");
  assert.ok(filter.includes('a\\",status.eq.Inactive\\%\\_\\\\'));
});
