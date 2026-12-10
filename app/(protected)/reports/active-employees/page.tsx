import Link from "next/link";
import ReportTools from "@/components/ReportTools";
import { requireRight } from "@/lib/auth/permissions";
import { isManagerRole } from "@/lib/auth/rights-check";
import { loadEmployeeReport, reportStatusOptions } from "@/lib/reports/master";
import { createSupabaseAdminClient } from "@/lib/supabase/admin";

type SearchParams = { status?: string | string[] };

export default async function ActiveEmployeesReport({
  searchParams,
}: {
  searchParams: Promise<SearchParams>;
}) {
  const { snapshot } = await requireRight("reports", "active_employees");
  const isManager = isManagerRole(snapshot.role);
  const options = reportStatusOptions(isManager, await searchParams);
  let employees;
  try {
    employees = await loadEmployeeReport(
      createSupabaseAdminClient(),
      isManager,
      options.status,
      false,
    );
  } catch (error) {
    console.error("Active Employees report failed to load.", error);
    return (
      <main className="reports-page">
        <h1>Active Employees</h1>
        <p className="reports-error" role="alert">We could not load this report. Please try again or contact support.</p>
      </main>
    );
  }

  return (
    <main className="reports-page">
      <header className="reports-heading">
        <div>
          <p><Link className="reports-back" href="/reports">Back to Reports</Link></p>
          <h1>Active Employees</h1>
          <p>Employees with no separation date or a separation date on or after today. Record status is shown separately.</p>
        </div>
      </header>
      <section className="reports-panel" aria-label="Active Employees report">
        <ReportTools href="/reports/active-employees" isManager={isManager} status={options.status} />
        <div className="reports-table-scroll">
          <table className="reports-table">
            <thead>
              <tr>
                <th scope="col">Employee No.</th>
                <th scope="col">Last Name</th>
                <th scope="col">First Name</th>
                <th scope="col">Gender</th>
                <th scope="col">Birth Date</th>
                <th scope="col">Hire Date</th>
                <th scope="col">Separation Date</th>
                {isManager && <><th scope="col">Record Status</th><th scope="col">Stamp</th></>}
              </tr>
            </thead>
            <tbody>
              {employees.map((employee) => (
                <tr
                  className={employee.status === "Inactive" ? "reports-inactive" : undefined}
                  key={employee.emp_no}
                >
                  <td>{employee.emp_no}</td>
                  <td>{employee.last_name ?? "—"}</td>
                  <td>{employee.first_name ?? "—"}</td>
                  <td>{employee.gender ?? "—"}</td>
                  <td>{employee.birth_date ?? "—"}</td>
                  <td>{employee.hire_date ?? "—"}</td>
                  <td>{employee.sep_date ?? "—"}</td>
                  {isManager && <><td>{employee.status}</td><td>{employee.stamp}</td></>}
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {employees.length === 0 && <p className="reports-empty">No active employees found.</p>}
      </section>
    </main>
  );
}
