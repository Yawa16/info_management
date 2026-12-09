import Link from "next/link";
import EmployeeForm from "@/components/EmployeeForm";
import EmployeeStatusButton from "@/components/EmployeeStatusButton";
import EmployeeJobHistoryMenu from "@/components/EmployeeJobHistoryMenu";
import ListSearch from "@/components/ListSearch";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import {
  loadEmployeeAssignments,
  loadEmployeeFormOptions,
  employeeListOptions,
  loadEmployees,
  type EmployeeAssignment,
  type EmployeeFormOptions,
  type EmployeeStatusFilter,
} from "@/lib/human-resources/employees";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";
import "../../customers/customers.css";

type SearchParams = {
  q?: string | string[];
  status?: string | string[];
  page?: string | string[];
};

function employeeUrl(search: string, status: EmployeeStatusFilter, page?: number) {
  const params = new URLSearchParams();
  if (search) params.set("q", search);
  if (status !== "Active") params.set("status", status);
  if (page && page > 1) params.set("page", String(page));
  const query = params.toString();
  return query ? `/human-resources/employees?${query}` : "/human-resources/employees";
}

function displayDate(value: string | null) {
  return value ? <time dateTime={value}>{value}</time> : "—";
}

export default async function EmployeesPage({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("human-resources", "employee_read");
  const isManager = isManagerRole(snapshot.role);
  const canAdd = canAccessModule(snapshot, "human-resources", "employee_add");
  const canEdit = canAccessModule(snapshot, "human-resources", "employee_edit");
  const canDelete = canAccessModule(snapshot, "human-resources", "employee_delete");
  const canViewHistory = canAccessModule(snapshot, "human-resources", "job_history_view");
  const canAddHistory = canAccessModule(snapshot, "human-resources", "job_history_add");
  const canEditHistory = canAccessModule(snapshot, "human-resources", "job_history_edit");
  const canDeleteHistory = canAccessModule(snapshot, "human-resources", "job_history_delete");
  const options = employeeListOptions(isManager, await searchParams);
  let result: Awaited<ReturnType<typeof loadEmployees>> | null = null;
  let formOptions: EmployeeFormOptions | null = null;
  let assignments = new Map<string, EmployeeAssignment>();
  try {
    result = await loadEmployees(createSupabaseAdminClient(), isManager, options);
    if (canAdd || canEdit || canAddHistory || canEditHistory) {
      const client = createSupabaseAdminClient();
      formOptions = await loadEmployeeFormOptions(client);
      if (canEdit) {
        assignments = await loadEmployeeAssignments(
          client,
          result.employees.map((employee) => employee.emp_no),
          canViewHistory,
        );
      }
    }
  } catch (error) {
    console.error("Employee page failed to load.", error);
    return (
      <main className="container customer-page">
        <h1>Employee Management</h1>
        <p className="customer-error" role="alert">
          We could not load employees. Please try again or contact support.
        </p>
      </main>
    );
  }
  if (!result) throw new Error("Employee list did not return results.");

  return (
    <main className="container customer-page">
      <header className="customer-heading">
        <div>
          <Link href="/human-resources">Human Resources</Link>
          <h1>Employee Management</h1>
          <p>Find employees and review their employment dates.</p>
        </div>
        {canAdd && formOptions && formOptions.jobs.length > 0 && formOptions.departments.length > 0 && (
          <EmployeeForm options={formOptions} />
        )}
      </header>
      <section className="customer-panel" aria-label="Employee list">
        {(canAdd || canEdit || canAddHistory || canEditHistory) && formOptions
          && (formOptions.jobs.length === 0 || formOptions.departments.length === 0) && (
          <p className="customer-error" role="alert">
            Employee and Job History forms require at least one active Job and Department.
          </p>
        )}
        <ListSearch
          search={options.search}
          label="Search employees"
          placeholder="Employee number, name or gender"
        />
        {result.counts && (
          <nav className="customer-tabs" aria-label="Filter employees by record status">
            {(["Active", "Inactive", "All"] as const).map((status) => (
              <Link
                key={status}
                href={employeeUrl(options.search, status)}
                aria-current={options.status === status ? "page" : undefined}
                className={options.status === status ? "is-current" : undefined}
              >
                {status} ({result.counts![status]})
              </Link>
            ))}
          </nav>
        )}
        <div className="user-table-scroll">
          <table className="user-management-table customer-table">
            <thead>
              <tr>
                <th scope="col">Employee No</th>
                <th scope="col">Last Name</th>
                <th scope="col">First Name</th>
                <th scope="col">Gender</th>
                <th scope="col">Birth Date</th>
                <th scope="col">Hire Date</th>
                <th scope="col">Separation Date</th>
                {isManager && (
                  <>
                    <th scope="col">Record Status</th>
                    <th scope="col">Stamp</th>
                  </>
                )}
                {(canEdit || canDelete || canViewHistory || canAddHistory || canEditHistory || canDeleteHistory || isManager)
                  && <th scope="col">Actions</th>}
              </tr>
            </thead>
            <tbody>
              {result.employees.map((employee) => (
                <tr
                  key={employee.emp_no}
                  className={employee.status === "Inactive" ? "customer-inactive" : undefined}
                >
                  <td>
                    <Link href={`/human-resources/employees/${encodeURIComponent(employee.emp_no)}`}>
                      {employee.emp_no}
                    </Link>
                  </td>
                  <td>{employee.last_name ?? "—"}</td>
                  <td>{employee.first_name ?? "—"}</td>
                  <td>{employee.gender ?? "—"}</td>
                  <td>{displayDate(employee.birth_date)}</td>
                  <td>{displayDate(employee.hire_date)}</td>
                  <td>{displayDate(employee.sep_date)}</td>
                  {isManager && (
                    <>
                      <td>
                        <span
                          className={`user-status-badge ${
                            employee.status === "Active" ? "status-active" : "customer-status-inactive"
                          }`}
                        >
                          {employee.status}
                        </span>
                      </td>
                      <td>{employee.stamp}</td>
                    </>
                  )}
                  {(canEdit || canDelete || canViewHistory || canAddHistory || canEditHistory || canDeleteHistory || isManager) && (
                    <td className="customer-actions">
                      {(canViewHistory || canAddHistory || canEditHistory || canDeleteHistory) && (
                        <EmployeeJobHistoryMenu
                          canAdd={canAddHistory}
                          canEdit={canEditHistory}
                          canDelete={canDeleteHistory}
                          canView={canViewHistory}
                          canViewInactive={isManager}
                          employeeName={[employee.first_name, employee.last_name].filter(Boolean).join(" ")}
                          employeeNo={employee.emp_no}
                          employeeHireDate={employee.hire_date}
                          employeeActive={employee.status !== "Inactive"}
                          jobs={formOptions?.jobs ?? []}
                          departments={formOptions?.departments ?? []}
                        />
                      )}
                      {(canEdit || canDelete || isManager) && employee.status !== "Inactive" && formOptions
                        && canEdit
                        && formOptions.jobs.length > 0 && formOptions.departments.length > 0 && (
                          <EmployeeForm
                            employee={{
                              ...employee,
                              assignment: assignments.get(employee.emp_no) ?? null,
                            }}
                            options={formOptions}
                          />
                        )}
                      {(canEdit || canDelete || isManager) && employee.status !== "Inactive" && canDelete && (
                        <EmployeeStatusButton
                          employeeNo={employee.emp_no}
                          employeeName={[employee.first_name, employee.last_name].filter(Boolean).join(" ") || null}
                          operation="delete"
                        />
                      )}
                      {(canEdit || canDelete || isManager) && employee.status === "Inactive" && isManager && (
                        <EmployeeStatusButton
                          employeeNo={employee.emp_no}
                          employeeName={[employee.first_name, employee.last_name].filter(Boolean).join(" ") || null}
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
        {result.employees.length === 0 && <p className="customer-empty">No employees found.</p>}
        <nav className="customer-pagination" aria-label="Employee pages">
          <span>{result.total} {result.total === 1 ? "employee" : "employees"}</span>
          {options.page > 1 && (
            <Link href={employeeUrl(options.search, options.status, options.page - 1)}>
              Previous
            </Link>
          )}
          <span>Page {options.page}</span>
          {options.page * result.pageSize < result.total && (
            <Link href={employeeUrl(options.search, options.status, options.page + 1)}>
              Next
            </Link>
          )}
        </nav>
      </section>
    </main>
  );
}
