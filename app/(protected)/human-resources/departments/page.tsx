import Link from "next/link";
import DepartmentForm from "@/components/DepartmentForm";
import DepartmentStatusButton from "@/components/DepartmentStatusButton";
import ListSearch from "@/components/ListSearch";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import {
  departmentListOptions,
  loadDepartments,
  type DepartmentStatusFilter,
} from "@/lib/human-resources/departments";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type SearchParams = {
  q?: string | string[];
  status?: string | string[];
  page?: string | string[];
};

function departmentUrl(search: string, status: DepartmentStatusFilter, page?: number) {
  const params = new URLSearchParams();
  if (search) params.set("q", search);
  if (status !== "Active") params.set("status", status);
  if (page && page > 1) params.set("page", String(page));
  const query = params.toString();
  return query ? `/human-resources/departments?${query}` : "/human-resources/departments";
}

export default async function DepartmentsPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("human-resources", "department_read");
  const isManager = isManagerRole(snapshot.role);
  const canAdd = canAccessModule(snapshot, "human-resources", "department_add");
  const canEdit = canAccessModule(snapshot, "human-resources", "department_edit");
  const canDelete = canAccessModule(snapshot, "human-resources", "department_delete");
  const options = departmentListOptions(isManager, await searchParams);
  let result;
  try {
    result = await loadDepartments(createSupabaseAdminClient(), isManager, options);
  } catch (error) {
    console.error("Department page failed to load.", error);
    return (
      <main className="container hr-list-page department-page">
        <h1>Departments</h1>
        <p className="department-error" role="alert">
          We could not load departments. Please try again or contact support.
        </p>
      </main>
    );
  }

  return (
    <main className="container hr-list-page department-page">
      <header className="hr-list-header">
        <h1>Departments</h1>
        <div className="hr-list-toolbar department-toolbar">
          {result.counts && (
            <nav aria-label="Filter departments by status" className="hr-status-tabs department-tabs">
              {(["Active", "Inactive", "All"] as const).map((status) => (
                <Link
                  aria-current={options.status === status ? "page" : undefined}
                  className={options.status === status ? "is-current" : undefined}
                  href={departmentUrl(options.search, status)}
                  key={status}
                >
                  {status} ({result.counts![status]})
                </Link>
              ))}
            </nav>
          )}
          <ListSearch
            label="Search departments"
            placeholder="Search departments..."
            search={options.search}
          />
          {canAdd && <DepartmentForm />}
        </div>
      </header>
      <section aria-label="Department list" className="hr-list-panel department-panel">
        <div className="user-table-scroll department-table-scroll">
          <table className={`user-management-table department-table${isManager ? " department-table-manager" : ""}`}>
            <thead>
              <tr>
                <th scope="col">Dept Code</th>
                <th scope="col">Department Name</th>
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
              {result.departments.map((department) => (
                <tr
                  className={department.status === "Inactive" ? "department-inactive" : undefined}
                  key={department.dept_code}
                >
                  <td className="department-code">{department.display_code}</td>
                  <td>{department.dept_name ?? "—"}</td>
                  {isManager && (
                    <>
                      <td>
                        <span className={`user-status-badge ${department.status === "Active" ? "status-active" : "department-status-inactive"}`}>
                          {department.status}
                        </span>
                      </td>
                      <td className="department-stamp">{department.stamp}</td>
                    </>
                  )}
                  {(canEdit || canDelete || isManager) && (
                    <td className="department-actions">
                      {department.status !== "Inactive" && canEdit && (
                        <DepartmentForm department={department} />
                      )}
                      {department.status !== "Inactive" && canDelete && (
                        <DepartmentStatusButton
                          departmentCode={department.dept_code}
                          displayCode={department.display_code}
                          departmentName={department.dept_name}
                          operation="delete"
                        />
                      )}
                      {department.status === "Inactive" && isManager && (
                        <DepartmentStatusButton
                          departmentCode={department.dept_code}
                          displayCode={department.display_code}
                          departmentName={department.dept_name}
                          operation="restore"
                        />
                      )}
                    </td>
                  )}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {result.departments.length === 0 && (
          <p className="department-empty">No departments found.</p>
        )}
        <nav aria-label="Department pages" className="hr-pagination department-pagination">
          <span>{result.total} {result.total === 1 ? "department" : "departments"}</span>
          {options.page > 1 && (
            <Link href={departmentUrl(options.search, options.status, options.page - 1)}>
              Previous
            </Link>
          )}
          <span>Page {options.page}</span>
          {options.page * result.pageSize < result.total && (
            <Link href={departmentUrl(options.search, options.status, options.page + 1)}>
              Next
            </Link>
          )}
        </nav>
      </section>
    </main>
  );
}
