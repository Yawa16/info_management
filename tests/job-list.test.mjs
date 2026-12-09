import assert from "node:assert/strict";
import test from "node:test";
import { createClient } from "@supabase/supabase-js";
import { jobListOptions, loadJobs } from "../lib/human-resources/jobs.ts";

function mockClient(requests, { jobs = [], profiles = [] } = {}) {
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
          return new Response(JSON.stringify(jobs.map((job, index) => ({
            entity: "job",
            source_code: job.job_code,
            display_code: `J-${String(index + 1).padStart(3, "0")}`,
          }))), {
            status: 200,
            headers: { "content-type": "application/json" },
          });
        }
        const status = request.searchParams.get("status");
        const count = status === "eq.Inactive" ? 1 : status === "eq.Active" ? 2 : 3;
        const headers = { "content-range": `0-${count - 1}/${count}`, "content-type": "application/json" };
        if (init.method === "HEAD") return new Response(null, { status: 200, headers });
        return new Response(JSON.stringify(jobs), { status: 200, headers });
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

test("job stamps resolve to the editor first name", async () => {
  const requests = [];
  const result = await loadJobs(
    mockClient(requests, {
      jobs: [{
        job_code: "J01",
        job_desc: "Engineer",
        stamp: "CREATED editor@example.com 2026-12-01 9:00 AM",
      }],
      profiles: [{
        id: "editor-id",
        first_name: "Mika",
        email: "editor@example.com",
      }],
    }),
    true,
    jobListOptions(true, {}),
  );

  assert.equal(result.jobs[0].stamp, "CREATED Mika 2026-12-01 9:00 AM");
  assert.equal(result.jobs[0].display_code, "J-001");
});
