import Link from "next/link";
import EmployeeForm from "@/components/EmployeeForm";
import EmployeeHistoryMenu from "@/components/EmployeeHistoryMenu";
import EmployeeStatusButton from "@/components/EmployeeStatusButton";
import ListSearch from "@/components/ListSearch";
import { requireRight } from "@/lib/auth/permissions";
import { canAccessModule, isManagerRole } from "@/lib/auth/rights-check";
import {
  loadEmployeeFormOptions,
  employeeListOptions,
  loadEmployees,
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
  try {
    result = await loadEmployees(createSupabaseAdminClient(), isManager, options);
    if (canAdd || canEdit) {
      const client = createSupabaseAdminClient();
      formOptions = await loadEmployeeFormOptions(client);
    }
  } catch (error) {
    console.error("Employee page failed to load.", error);
    return (
      <main className="container hr-list-page">
        <h1>Employees</h1>
        <p className="customer-error" role="alert">
          We could not load employees. Please try again or contact support.
        </p>
      </main>
    );
  }
  if (!result) throw new Error("Employee list did not return results.");

  return (
    <main className="container hr-list-page">
      <header className="hr-list-header">
        <h1>Employees</h1>
        <div className="hr-list-toolbar">
          {result.counts && (
            <nav className="hr-status-tabs" aria-label="Filter employees by record status">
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
          <div className="hr-list-controls">
            <ListSearch
              search={options.search}
              label="Search employees"
              placeholder="Search employees..."
            />
            {canAdd && formOptions && <EmployeeForm options={formOptions} />}
          </div>
        </div>
      </header>
      <section className="hr-list-panel" aria-label="Employee list">
        <div className="user-table-scroll">
          <table className="user-management-table hr-table">
            <thead>
              <tr>
                <th scope="col">Emp No</th>
                <th scope="col">Last Name</th>
                <th scope="col">First Name</th>
                <th scope="col">Gender</th>
                <th scope="col">Birth Date</th>
                <th scope="col">Hire Date</th>
                <th scope="col">Sep Date</th>
                {isManager && (
                  <>
                    <th scope="col">Status</th>
                    <th scope="col">Stamp</th>
                  </>
                )}
                {(canViewHistory || canEdit || canDelete || isManager) && <th scope="col">Actions</th>}
              </tr>
            </thead>
            <tbody>
              {result.employees.map((employee) => (
                <tr
                  key={employee.emp_no}
                  className={employee.status === "Inactive" ? "hr-row-inactive" : undefined}
                >
                  <td>{employee.display_code}</td>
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
                  {(canViewHistory || canEdit || canDelete || isManager) && (
                    <td className="hr-actions">
                      {canViewHistory && (
                        <EmployeeHistoryMenu
                          canAdd={canAddHistory}
                          canEdit={canEditHistory}
                          canDelete={canDeleteHistory}
                          employeeName={[employee.first_name, employee.last_name].filter(Boolean).join(" ")}
                          employeeNo={employee.emp_no}
                          displayEmployeeNo={employee.display_code}
                          employeeHireDate={employee.hire_date}
                          employeeActive={employee.status !== "Inactive"}
                        />
                      )}
                      {employee.status !== "Inactive" && formOptions
                        && canEdit
                        && (
                        <EmployeeForm
                          employee={employee}
                          options={formOptions}
                        />
                      )}
                      {employee.status !== "Inactive" && canDelete && (
                        <EmployeeStatusButton
                          employeeNo={employee.emp_no}
                          displayEmployeeNo={employee.display_code}
                          employeeName={[employee.first_name, employee.last_name].filter(Boolean).join(" ") || null}
                          operation="delete"
                        />
                      )}
                      {employee.status === "Inactive" && isManager && (
                        <EmployeeStatusButton
                          employeeNo={employee.emp_no}
                          displayEmployeeNo={employee.display_code}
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
        {result.employees.length === 0 && <p className="hr-empty">No employees found.</p>}
        <nav className="hr-pagination" aria-label="Employee pages">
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
