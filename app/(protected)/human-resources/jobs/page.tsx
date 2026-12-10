import Link from "next/link";
import JobForm from "@/components/JobForm";
import JobStatusButton from "@/components/JobStatusButton";
import ListSearch from "@/components/ListSearch";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import { jobListOptions, loadJobs, type JobStatusFilter } from "@/lib/human-resources/jobs";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import "../../customers/customers.css";

type SearchParams = {
  q?: string | string[];
  status?: string | string[];
  page?: string | string[];
};

function jobUrl(search: string, status: JobStatusFilter, page?: number) {
  const params = new URLSearchParams();
  if (search) params.set("q", search);
  if (status !== "Active") params.set("status", status);
  if (page && page > 1) params.set("page", String(page));
  const query = params.toString();
  return query ? `/human-resources/jobs?${query}` : "/human-resources/jobs";
}

export default async function JobsPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("human-resources", "job_read");
  const isManager = isManagerRole(snapshot.role);
  const canAdd = canAccessModule(snapshot, "human-resources", "job_add");
  const canEdit = canAccessModule(snapshot, "human-resources", "job_edit");
  const canDelete = canAccessModule(snapshot, "human-resources", "job_delete");
  const options = jobListOptions(isManager, await searchParams);
  let result;
  try {
    result = await loadJobs(createSupabaseAdminClient(), isManager, options);
  } catch (error) {
    console.error("Job page failed to load.", error);
    return (
      <main className="container hr-list-page">
        <h1>Jobs</h1>
        <p className="customer-error" role="alert">
          We could not load jobs. Please try again or contact support.
        </p>
      </main>
    );
  }

  return (
    <main className="container hr-list-page">
      <header className="hr-list-header">
        <h1>Jobs</h1>
        <div className="hr-list-toolbar">
          {result.counts && (
            <nav aria-label="Filter jobs by status" className="hr-status-tabs">
              {(["Active", "Inactive", "All"] as const).map((status) => (
                <Link
                  aria-current={options.status === status ? "page" : undefined}
                  className={options.status === status ? "is-current" : undefined}
                  href={jobUrl(options.search, status)}
                  key={status}
                >
                  {status} ({result.counts![status]})
                </Link>
              ))}
            </nav>
          )}
          <div className="hr-list-controls">
            <ListSearch search={options.search} label="Search jobs" placeholder="Search jobs..." />
            {canAdd && <JobForm />}
          </div>
        </div>
      </header>
      <section aria-label="Job list" className="hr-list-panel">
        <div className="user-table-scroll">
          <table className="user-management-table hr-table">
            <thead>
              <tr>
                <th scope="col">Job Code</th>
                <th scope="col">Description</th>
                {isManager && (
                  <>
                    <th scope="col">Status</th>
                    <th scope="col">Stamp</th>
                  </>
                )}
                {(canEdit || canDelete || isManager) && <th scope="col">Actions</th>}
              </tr>
            </thead>
            <tbody>
              {result.jobs.map((job) => (
                <tr className={job.status === "Inactive" ? "hr-row-inactive" : undefined} key={job.job_code}>
                  <td>{job.display_code}</td>
                  <td>{job.job_desc ?? "—"}</td>
                  {isManager && (
                    <>
                      <td>
                        <span className={`user-status-badge ${job.status === "Active" ? "status-active" : "customer-status-inactive"}`}>
                          {job.status}
                        </span>
                      </td>
                      <td>{job.stamp}</td>
                    </>
                  )}
                  {(canEdit || canDelete || isManager) && (
                    <td className="hr-actions">
                      {job.status !== "Inactive" && canEdit && <JobForm job={job} />}
                      {job.status !== "Inactive" && canDelete && (
                        <JobStatusButton description={job.job_desc} jobCode={job.job_code} displayCode={job.display_code} operation="delete" />
                      )}
                      {job.status === "Inactive" && isManager && (
                        <JobStatusButton description={job.job_desc} jobCode={job.job_code} displayCode={job.display_code} operation="restore" />
                      )}
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {result.jobs.length === 0 && <p className="hr-empty">No jobs found.</p>}
        <nav aria-label="Job pages" className="hr-pagination">
          <span>{result.total} {result.total === 1 ? "job" : "jobs"}</span>
          {options.page > 1 && <Link href={jobUrl(options.search, options.status, options.page - 1)}>Previous</Link>}
          <span>Page {options.page}</span>
          {options.page * result.pageSize < result.total && <Link href={jobUrl(options.search, options.status, options.page + 1)}>Next</Link>}
        </nav>
      </section>
    </main>
  );
}
