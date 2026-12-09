import type { SupabaseClient } from "@supabase/supabase-js";
import { formatAuditStamp, loadStampActorNames } from "../audit/stamps.ts";
import { loadHrDisplayCodes } from "./display-codes.ts";

export type JobStatusFilter = "Active" | "Inactive" | "All";

export type Job = {
  job_code: string;
  display_code: string;
  job_desc: string | null;
  status?: "Active" | "Inactive";
  stamp?: string;
};

type JobRow = Omit<Job, "display_code">;

const PAGE_SIZE = 50;

export function jobListOptions(
  isManager: boolean,
  params: { q?: string | string[]; status?: string | string[]; page?: string | string[] },
) {
  const search = typeof params.q === "string" ? params.q.trim().slice(0, 100) : "";
  const status: JobStatusFilter =
    isManager && (params.status === "Inactive" || params.status === "All")
      ? params.status
      : "Active";
  const parsedPage = typeof params.page === "string" ? Number(params.page) : 1;
  const page =
    Number.isSafeInteger(parsedPage) && parsedPage > 0 && parsedPage <= 100000
      ? parsedPage
      : 1;
  return { search, status, page };
}

function searchFilter(search: string) {
  const escaped = search.replace(/\\/g, "\\\\").replace(/[%_*]/g, "\\$&").replace(/"/g, '\\"');
  const pattern = `"%${escaped}%"`;
  return ["job_code", "job_desc"].map((column) => `${column}.ilike.${pattern}`).join(",");
}

export async function loadJobs(
  client: SupabaseClient,
  isManager: boolean,
  options: ReturnType<typeof jobListOptions>,
) {
  const { search, page } = options;
  const status = isManager ? options.status : "Active";
  const filter = search ? searchFilter(search) : null;
  const from = (page - 1) * PAGE_SIZE;
  let rowsQuery = client
    .from("job_management")
    .select(
      isManager ? "job_code,job_desc,status,stamp" : "job_code,job_desc",
      { count: "exact" },
    )
    .order("job_code")
    .range(from, from + PAGE_SIZE - 1);
  if (status !== "All") rowsQuery = rowsQuery.eq("status", status);
  if (filter) rowsQuery = rowsQuery.or(filter);

  const countStatus = (value: "Active" | "Inactive") => {
    let query = client.from("job_management").select("job_code", { count: "exact", head: true }).eq("status", value);
    if (filter) query = query.or(filter);
    return query;
  };

  const [rows, active, inactive] = await Promise.all([
    rowsQuery.overrideTypes<JobRow[], { merge: false }>(),
    isManager ? countStatus("Active") : Promise.resolve(null),
    isManager ? countStatus("Inactive") : Promise.resolve(null),
  ]);
  const error = rows.error ?? active?.error ?? inactive?.error;
  if (error || rows.count === null || (isManager && (active?.count == null || inactive?.count == null))) {
    console.error("Unable to load Job Management.", {
      code: error?.code,
      message: error?.message ?? "Job count was not returned.",
    });
    throw new Error("Unable to load jobs.");
  }

  const stampNames = isManager
    ? await loadStampActorNames(client, rows.data.map((job) => job.stamp), "Job")
    : new Map<string, string>();
  const displayCodes = await loadHrDisplayCodes(
    client,
    "job",
    rows.data.map((job) => job.job_code),
  );
  return {
    jobs: rows.data.map((job) => ({
      ...job,
      display_code: displayCodes.get(job.job_code)!,
      stamp: isManager ? formatAuditStamp(job.stamp, stampNames) : undefined,
    })),
    total: rows.count,
    pageSize: PAGE_SIZE,
    counts: isManager
      ? { Active: active!.count!, Inactive: inactive!.count!, All: active!.count! + inactive!.count! }
      : null,
  };
}
